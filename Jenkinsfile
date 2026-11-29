pipeline {
  agent { label 'travelmemory-srilekha' }

  options {
    timestamps()
    timeout(time: 30, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
    IMAGE_TAG     = "${env.BUILD_NUMBER}-${env.GIT_COMMIT.take(7)}"
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('Secrets scan') {
      steps {
        sh 'gitleaks detect --source . --no-git --exit-code 1'
      }
    }

    stage('Backend install & tests') {
      steps {
        dir('backend') {
          sh 'npm ci'
          sh 'npm test --if-present'
        }
      }
    }

    stage('Backend dependency audit') {
      steps {
        dir('backend') {
          sh 'npm audit --audit-level=high'
        }
      }
    }

    stage('Frontend install, tests & build') {
      steps {
        dir('frontend') {
          sh 'npm ci'
          sh 'npm test -- --watchAll=false --passWithNoTests'
          sh 'npm run build'
        }
      }
    }

    stage('Frontend dependency audit') {
      steps {
        dir('frontend') {
          catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE') {
            sh 'npm audit --audit-level=high'
          }
        }
      }
    }

    stage('Docker build') {
      steps {
        sh 'docker build -t $REGISTRY/$BACKEND_REPO:$IMAGE_TAG backend'
        sh 'docker build -t $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG frontend'
      }
    }

    stage('Container scan (Trivy)') {
      steps {
        sh 'trivy image --exit-code 0 --severity HIGH --format table -o trivy-backend-high.txt $REGISTRY/$BACKEND_REPO:$IMAGE_TAG'
        sh 'trivy image --exit-code 0 --severity HIGH --format table -o trivy-frontend-high.txt $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG'
        sh 'trivy image --exit-code 1 --severity CRITICAL $REGISTRY/$BACKEND_REPO:$IMAGE_TAG'
        sh 'trivy image --exit-code 1 --severity CRITICAL $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG'
      }
    }

    stage('Push to ECR') {
      steps {
        withCredentials([aws(credentialsId: 'aws-srilekha',
                             accessKeyVariable: 'AWS_ACCESS_KEY_ID',
                             secretKeyVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh 'aws ecr get-login-password --region $AWS_REGION | docker login -u AWS --password-stdin $REGISTRY'
          sh 'docker push $REGISTRY/$BACKEND_REPO:$IMAGE_TAG'
          sh 'docker push $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG'
          sh 'echo "$IMAGE_TAG" > image-tag.txt'
        }
      }
    }
  }

  post {
    always {
      archiveArtifacts artifacts: 'trivy-*.txt,image-tag.txt', allowEmptyArchive: true
    }
    success {
      build job: 'travelmemory-cd-srilekha',
            parameters: [
              string(name: 'IMAGE_TAG', value: env.IMAGE_TAG),
              string(name: 'DEPLOY_TARGET', value: 'ec2')
            ],
            wait: false
    }
    unstable {
      echo 'CI completed with warnings (HIGH CVEs or frontend npm audit) - check archived reports'
      build job: 'travelmemory-cd-srilekha',
            parameters: [
              string(name: 'IMAGE_TAG', value: env.IMAGE_TAG),
              string(name: 'DEPLOY_TARGET', value: 'ec2')
            ],
            wait: false
    }
    failure {
      echo "CI build #${env.BUILD_NUMBER} failed - check stage logs"
    }
    cleanup {
      sh '''
        docker rmi $REGISTRY/$BACKEND_REPO:$IMAGE_TAG $REGISTRY/$FRONTEND_REPO:$IMAGE_TAG || true
        docker image prune -f
        docker logout $REGISTRY || true
      '''
      cleanWs(deleteDirs: true, notFailBuild: true)
    }
  }
}
