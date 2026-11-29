pipeline {
  agent { label 'travelmemory-srilekha' }

  options {
    timestamps()
    timeout(time: 40, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
    APP_IP        = '65.1.101.173'
  }

  stages {
    stage('SSH check') {
      steps {
        sshagent(credentials: ['app-pem-srilekha']) {
          sh 'ssh -o StrictHostKeyChecking=yes ubuntu@$APP_IP "hostname && docker ps"'
        }
      }
    }
  }
}
